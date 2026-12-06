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
	#include <limits>
	#include <string>
	#include <vector>
#endif

#include "game/character_auction/character_auction_rules.hpp"

namespace {
	constexpr int64_t kMidnight = 1'800'000'000 - (1'800'000'000 % 86400);
	constexpr uint32_t kSixInTheMorning = 6 * 3600;

	CharacterAuctionSellerState validSeller() {
		CharacterAuctionSellerState state;
		state.level = 8;
		state.inProtectionZone = true;
		state.transferableCoins = 50;
		return state;
	}

	struct Fixture {
		CharacterAuctionSettings settings;
		CharacterAuctionWindow window = CharacterAuctionRules::computeWindow(settings, kMidnight + kSixInTheMorning);
		std::vector<CharacterAuctionItem> items = { { 3031, 0, 100 }, { 3366, 0, 1 }, { 3366, 2, 1 }, { 3043, 0, 5 }, { 3035, 0, 9 } };
		std::vector<CharacterAuctionItem> storeItems = { { 22118, 0, 3 }, { 22721, 0, 1 } };
		std::vector<CharacterAuctionHighlightGroup> highlights = {
			{ CharacterAuctionHighlightCategory::Skills, "Skills", { { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 0), "Magic Level 80" }, { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 1), "Sword Fighting 100" } } },
			{ CharacterAuctionHighlightCategory::Gold, "Gold", { { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Gold, 0), "1,000 gold" } } },
			{ CharacterAuctionHighlightCategory::Bosstiary, "Bosstiary", { { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Bosstiary, 0), "10 boss points" } } },
		};

		CharacterAuctionRequest validRequest() const {
			CharacterAuctionRequest request;
			request.minimumBid = settings.minimumBid;
			request.endTimestamp = window.minimumEnd;
			return request;
		}

		std::vector<std::string> validate(const CharacterAuctionRequest &request, uint32_t coins = 50) const {
			return CharacterAuctionRules::validateRequest(settings, window, request, items, storeItems, highlights, coins);
		}
	};
} // namespace

TEST(CharacterAuctionRulesTest, AllConditionsFulfilledForValidSeller) {
	const CharacterAuctionSettings settings;
	const auto conditions = CharacterAuctionRules::evaluateConditions(settings, validSeller());
	EXPECT_EQ(conditions.size(), 20u);
	EXPECT_TRUE(CharacterAuctionRules::allConditionsFulfilled(conditions));
}

TEST(CharacterAuctionRulesTest, EachRequirementBlocksItsOwnCondition) {
	const CharacterAuctionSettings settings;
	const auto failingIndex = [&settings](const CharacterAuctionSellerState &state) {
		const auto conditions = CharacterAuctionRules::evaluateConditions(settings, state);
		int found = -1;
		for (size_t i = 0; i < conditions.size(); ++i) {
			if (!conditions[i].fulfilled) {
				if (found != -1) {
					return -2; // more than one failed
				}
				found = static_cast<int>(i);
			}
		}
		return found;
	};

	CharacterAuctionSellerState state;

	state = validSeller();
	state.accountHasAuction = true;
	EXPECT_EQ(failingIndex(state), 1);

	state = validSeller();
	state.transferableCoins = 49;
	EXPECT_EQ(failingIndex(state), 3);

	state = validSeller();
	state.level = 7;
	EXPECT_EQ(failingIndex(state), 4);

	state = validSeller();
	state.ownsHouse = true;
	EXPECT_EQ(failingIndex(state), 5);

	state = validSeller();
	state.bidsOnHouse = true;
	EXPECT_EQ(failingIndex(state), 6);

	state = validSeller();
	state.inHouseTransfer = true;
	EXPECT_EQ(failingIndex(state), 7);

	state = validSeller();
	state.inGuild = true;
	EXPECT_EQ(failingIndex(state), 8);

	state = validSeller();
	state.hasGuildApplication = true;
	EXPECT_EQ(failingIndex(state), 9);

	state = validSeller();
	state.marketOffers = 1;
	EXPECT_EQ(failingIndex(state), 10);

	state = validSeller();
	state.scheduledForDeletion = true;
	EXPECT_EQ(failingIndex(state), 11);

	state = validSeller();
	state.hasSkull = true;
	EXPECT_EQ(failingIndex(state), 13);

	state = validSeller();
	state.inProtectionZone = false;
	EXPECT_EQ(failingIndex(state), 17);

	state = validSeller();
	state.hasLogoutBlock = true;
	EXPECT_EQ(failingIndex(state), 18);
}

TEST(CharacterAuctionRulesTest, NextServerSaveIsStrictlyInTheFuture) {
	// Before today's server save: it is today.
	EXPECT_EQ(CharacterAuctionRules::nextServerSave(kMidnight + 3600, kMidnight, kSixInTheMorning), kMidnight + kSixInTheMorning);
	// Exactly at the server save and after it: tomorrow.
	EXPECT_EQ(CharacterAuctionRules::nextServerSave(kMidnight + kSixInTheMorning, kMidnight, kSixInTheMorning), kMidnight + kSixInTheMorning + 86400);
	EXPECT_EQ(CharacterAuctionRules::nextServerSave(kMidnight + 20 * 3600, kMidnight, kSixInTheMorning), kMidnight + kSixInTheMorning + 86400);
	// A stale midnight still yields a future server save.
	EXPECT_EQ(CharacterAuctionRules::nextServerSave(kMidnight + 3 * 86400, kMidnight, kSixInTheMorning), kMidnight + kSixInTheMorning + 3 * 86400);
	// An out-of-range second of day wraps instead of skipping days.
	EXPECT_EQ(CharacterAuctionRules::nextServerSave(kMidnight, kMidnight, 86400 + 60), kMidnight + 60);
}

TEST(CharacterAuctionRulesTest, WindowFollowsTheConfiguredDays) {
	CharacterAuctionSettings settings;
	const int64_t serverSave = kMidnight + kSixInTheMorning;
	auto window = CharacterAuctionRules::computeWindow(settings, serverSave);
	EXPECT_EQ(window.start, static_cast<uint32_t>(serverSave));
	EXPECT_EQ(window.minimumEnd, static_cast<uint32_t>(serverSave + 86400));
	EXPECT_EQ(window.maximumEnd, static_cast<uint32_t>(serverSave + 28 * 86400));

	// A maximum below the minimum never produces an inverted range.
	settings.minimumDays = 5;
	settings.maximumDays = 2;
	window = CharacterAuctionRules::computeWindow(settings, serverSave);
	EXPECT_EQ(window.minimumEnd, window.maximumEnd);

	// Timestamps are clamped to what fits the 32-bit field of the packet.
	settings.minimumDays = 1;
	settings.maximumDays = std::numeric_limits<uint32_t>::max();
	window = CharacterAuctionRules::computeWindow(settings, serverSave);
	EXPECT_EQ(window.maximumEnd, std::numeric_limits<uint32_t>::max());
	EXPECT_EQ(CharacterAuctionRules::computeWindow(settings, -10).start, 0u);
}

TEST(CharacterAuctionRulesTest, AcceptsMinimalAndFullConfigurations) {
	const Fixture fixture;
	EXPECT_TRUE(fixture.validate(fixture.validRequest()).empty());

	auto request = fixture.validRequest();
	request.minimumBid = CharacterAuctionRules::MaximumStartBid;
	request.endTimestamp = fixture.window.maximumEnd;
	request.items = { { 3031, 0 }, { 3366, 0 }, { 3366, 2 }, { 3043, 0 } };
	request.storeItems = { { 22118, 0 }, { 22721, 0 } };
	request.highlights = {
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 1),
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Gold, 0),
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Bosstiary, 0),
	};
	EXPECT_TRUE(fixture.validate(request).empty());
}

TEST(CharacterAuctionRulesTest, RejectsPriceOutsideTheRange) {
	const Fixture fixture;
	for (const uint32_t price : { 0u, 1u, 56u, CharacterAuctionRules::MaximumStartBid + 1, std::numeric_limits<uint32_t>::max() }) {
		auto request = fixture.validRequest();
		request.minimumBid = price;
		EXPECT_EQ(fixture.validate(request).size(), 1u) << "price " << price;
	}
}

TEST(CharacterAuctionRulesTest, RejectsEndOutsideTheWindow) {
	const Fixture fixture;
	for (const uint32_t end : { 0u, fixture.window.start, fixture.window.minimumEnd - 1, fixture.window.maximumEnd + 1, std::numeric_limits<uint32_t>::max() }) {
		auto request = fixture.validRequest();
		request.endTimestamp = end;
		EXPECT_EQ(fixture.validate(request).size(), 1u) << "end " << end;
	}
}

TEST(CharacterAuctionRulesTest, RejectsTooManySelections) {
	const Fixture fixture;

	auto request = fixture.validRequest();
	request.items = { { 3031, 0 }, { 3366, 0 }, { 3366, 2 }, { 3043, 0 }, { 3035, 0 } };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	// Store items and text highlights share the limit of five.
	request = fixture.validRequest();
	request.storeItems = { { 22118, 0 }, { 22721, 0 } };
	request.highlights = {
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 0),
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 1),
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Gold, 0),
		CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Bosstiary, 0),
	};
	EXPECT_EQ(fixture.validate(request).size(), 1u);
}

TEST(CharacterAuctionRulesTest, RejectsDuplicatedAndUnknownSelections) {
	const Fixture fixture;

	auto request = fixture.validRequest();
	request.items = { { 3031, 0 }, { 3031, 0 } };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	// The tier is part of the identity of an item.
	request = fixture.validRequest();
	request.items = { { 3366, 1 } };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	request = fixture.validRequest();
	request.items = { { 9999, 0 } };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	// An item of the character is not a Store item and vice versa.
	request = fixture.validRequest();
	request.storeItems = { { 3031, 0 } };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	request = fixture.validRequest();
	request.highlights = { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Quests, 0) };
	EXPECT_EQ(fixture.validate(request).size(), 1u);

	request = fixture.validRequest();
	request.highlights = { CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Skills, 2) };
	EXPECT_EQ(fixture.validate(request).size(), 1u);
}

TEST(CharacterAuctionRulesTest, RejectsMissingFee) {
	const Fixture fixture;
	EXPECT_EQ(fixture.validate(fixture.validRequest(), 49).size(), 1u);
	EXPECT_EQ(fixture.validate(fixture.validRequest(), 0).size(), 1u);
	EXPECT_TRUE(fixture.validate(fixture.validRequest(), 50).empty());
}

TEST(CharacterAuctionRulesTest, HighlightIdsCarryTheCategory) {
	const Fixture fixture;
	const auto id = CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory::Bosstiary, 0);
	EXPECT_EQ(id, 13 << 8);

	auto category = CharacterAuctionHighlightCategory::Skills;
	const auto* highlight = CharacterAuctionRules::findHighlight(fixture.highlights, id, &category);
	ASSERT_NE(highlight, nullptr);
	EXPECT_EQ(highlight->text, "10 boss points");
	EXPECT_EQ(category, CharacterAuctionHighlightCategory::Bosstiary);
	EXPECT_EQ(CharacterAuctionRules::findHighlight(fixture.highlights, 0xFFFF), nullptr);
}

TEST(CharacterAuctionRulesTest, CommissionIsRoundedDown) {
	CharacterAuctionSettings settings;
	EXPECT_EQ(CharacterAuctionRules::commission(settings, 57), 6u); // 6.84
	EXPECT_EQ(CharacterAuctionRules::sellerPayout(settings, 57), 51u);
	EXPECT_EQ(CharacterAuctionRules::commission(settings, 100), 12u);
	EXPECT_EQ(CharacterAuctionRules::commission(settings, 0), 0u);
	EXPECT_EQ(CharacterAuctionRules::commission(settings, 8), 0u); // 0.96
	// No overflow at the top of the range.
	EXPECT_EQ(CharacterAuctionRules::commission(settings, std::numeric_limits<uint32_t>::max()), 515396075u);

	// A percentage above 100 never pays out a negative amount.
	settings.commissionPercent = 250;
	EXPECT_EQ(CharacterAuctionRules::commission(settings, 1000), 1000u);
	EXPECT_EQ(CharacterAuctionRules::sellerPayout(settings, 1000), 0u);
}

TEST(CharacterAuctionRulesTest, CycleStartsThenClosesOneStepAtATime) {
	using enum CharacterAuctionTransition;
	CharacterAuctionSnapshot auction;
	auction.status = CharacterAuctionStatus::Pending;
	auction.startAt = 1000;
	auction.endAt = 2000;

	EXPECT_EQ(None, CharacterAuctionRules::nextTransition(auction, 999));
	EXPECT_EQ(Start, CharacterAuctionRules::nextTransition(auction, 1000));
	// The server was off past the end: it still starts first, then closes.
	EXPECT_EQ(Start, CharacterAuctionRules::nextTransition(auction, 5000));

	auction.status = CharacterAuctionStatus::Running;
	EXPECT_EQ(None, CharacterAuctionRules::nextTransition(auction, 1999));
	EXPECT_EQ(CloseWithoutBid, CharacterAuctionRules::nextTransition(auction, 2000));
	auction.hasBidder = true;
	EXPECT_EQ(CloseWithWinner, CharacterAuctionRules::nextTransition(auction, 2000));
}

TEST(CharacterAuctionRulesTest, AwaitingPaymentRetriesUntilTheDeadline) {
	using enum CharacterAuctionTransition;
	CharacterAuctionSnapshot auction;
	auction.status = CharacterAuctionStatus::AwaitingPayment;
	auction.hasBidder = true;
	auction.paymentDueAt = 9000;

	EXPECT_EQ(RetryPayment, CharacterAuctionRules::nextTransition(auction, 8999));
	EXPECT_EQ(Annul, CharacterAuctionRules::nextTransition(auction, 9000));
}

TEST(CharacterAuctionRulesTest, ClosedAuctionsNeverMoveAgain) {
	for (const auto status : { CharacterAuctionStatus::Finished, CharacterAuctionStatus::Cancelled, CharacterAuctionStatus::Annulled }) {
		CharacterAuctionSnapshot auction;
		auction.status = status;
		auction.hasBidder = true;
		EXPECT_EQ(CharacterAuctionTransition::None, CharacterAuctionRules::nextTransition(auction, 1'000'000'000));
		EXPECT_FALSE(CharacterAuctionRules::isActive(status));
	}
	EXPECT_TRUE(CharacterAuctionRules::isActive(CharacterAuctionStatus::Pending));
	EXPECT_TRUE(CharacterAuctionRules::isActive(CharacterAuctionStatus::Running));
	EXPECT_TRUE(CharacterAuctionRules::isActive(CharacterAuctionStatus::AwaitingPayment));
}

TEST(CharacterAuctionRulesTest, SettlementUsesTheReserveFirst) {
	// price 1000, reserve 100, 900 transferable: exactly enough
	auto settlement = CharacterAuctionRules::settle(12, 1000, 100, 900);
	EXPECT_TRUE(settlement.paid);
	EXPECT_EQ(100u, settlement.reserveUsed);
	EXPECT_EQ(0u, settlement.reserveRefund);
	EXPECT_EQ(900u, settlement.charge);
	EXPECT_EQ(120u, settlement.commission);
	EXPECT_EQ(880u, settlement.sellerPayout);

	// one coin short: nothing is charged
	settlement = CharacterAuctionRules::settle(12, 1000, 100, 899);
	EXPECT_FALSE(settlement.paid);
	EXPECT_EQ(0u, settlement.charge);
	EXPECT_EQ(0u, settlement.reserveUsed);
	EXPECT_EQ(0u, settlement.sellerPayout);
}

TEST(CharacterAuctionRulesTest, SettlementRefundsTheReserveAboveThePrice) {
	// the limit was far above the price that was reached
	const auto settlement = CharacterAuctionRules::settle(12, 57, 500, 0);
	EXPECT_TRUE(settlement.paid);
	EXPECT_EQ(57u, settlement.reserveUsed);
	EXPECT_EQ(443u, settlement.reserveRefund);
	EXPECT_EQ(0u, settlement.charge);
	EXPECT_EQ(6u, settlement.commission); // 6.84 rounded down
	EXPECT_EQ(51u, settlement.sellerPayout);
}

TEST(CharacterAuctionRulesTest, SettlementDoesNotOverflowAtTheHighestPrice) {
	const auto settlement = CharacterAuctionRules::settle(12, CharacterAuctionRules::MaximumStartBid, 0, CharacterAuctionRules::MaximumStartBid);
	EXPECT_TRUE(settlement.paid);
	EXPECT_EQ(119'999'999u, settlement.commission);
	EXPECT_EQ(CharacterAuctionRules::MaximumStartBid, settlement.commission + settlement.sellerPayout);
}

TEST(CharacterAuctionRulesTest, CancelFollowsTheStateOfTheAuction) {
	auto outcome = CharacterAuctionRules::cancelOutcome(CharacterAuctionStatus::Pending, false);
	EXPECT_TRUE(outcome.allowed);
	EXPECT_TRUE(outcome.refundFee);

	outcome = CharacterAuctionRules::cancelOutcome(CharacterAuctionStatus::Running, false);
	EXPECT_TRUE(outcome.allowed);
	EXPECT_FALSE(outcome.refundFee);

	EXPECT_FALSE(CharacterAuctionRules::cancelOutcome(CharacterAuctionStatus::Running, true).allowed);
	for (const auto status : { CharacterAuctionStatus::AwaitingPayment, CharacterAuctionStatus::Finished, CharacterAuctionStatus::Cancelled, CharacterAuctionStatus::Annulled }) {
		EXPECT_FALSE(CharacterAuctionRules::cancelOutcome(status, false).allowed);
	}
}
