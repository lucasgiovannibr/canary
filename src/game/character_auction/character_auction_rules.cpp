/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "game/character_auction/character_auction_rules.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <algorithm>
	#include <limits>
	#include <set>
#endif

namespace {
	// Bounded conversion: timestamps travel as 32 bits on the wire.
	uint32_t clampToU32(int64_t value) {
		if (value <= 0) {
			return 0;
		}
		const auto maximum = static_cast<int64_t>(std::numeric_limits<uint32_t>::max());
		return static_cast<uint32_t>(std::min(value, maximum));
	}

	template <typename T>
	bool hasDuplicates(const std::vector<T> &values) {
		const std::set<T> unique(values.begin(), values.end());
		return unique.size() != values.size();
	}
} // namespace

// The official client does not carry the condition texts: the server sends them. Wording and order are the ones
// of a print of the official client (2021); ASSUMED(15.40): that they are unchanged in 15.40.
// "Your account must be protected by two-factor authentication." is left out: this server has no such requirement.
// The lines marked "always" name a system this server does not have, so nothing can break them here.
std::vector<CharacterAuctionCondition> CharacterAuctionRules::evaluateConditions(const CharacterAuctionSettings &settings, const CharacterAuctionSellerState &state) {
	std::vector<CharacterAuctionCondition> conditions;
	conditions.reserve(20);

	conditions.push_back({ "Your character may only hold allowed items.", true }); // always
	conditions.push_back({ "You may not have any open character trade auctions.", !state.accountHasAuction });
	conditions.push_back({ "Your account may not have an orange, red or black conduct level.", true }); // always
	conditions.push_back({ "You need to have enough transferable Tibia Coins to create this auction.", state.transferableCoins >= settings.fee });
	conditions.push_back({ "The character needs to be at least level " + std::to_string(settings.minimumLevel) + ".", state.level >= settings.minimumLevel });
	conditions.push_back({ "The character may not own any houses.", !state.ownsHouse });
	conditions.push_back({ "The character may not bid for a house.", !state.bidsOnHouse });
	conditions.push_back({ "The character may not be involved in a house transfer.", !state.inHouseTransfer });
	conditions.push_back({ "The character may not be a member of a guild.", !state.inGuild });
	conditions.push_back({ "The character may not have applied to a guild.", !state.hasGuildApplication });
	conditions.push_back({ "The character may not have any running offers in the Market.", state.marketOffers == 0 });
	conditions.push_back({ "The character may not be scheduled for deletion.", !state.scheduledForDeletion });
	conditions.push_back({ "The character may not be a Tournament character.", true }); // always
	conditions.push_back({ "The character may not be marked with a skull.", !state.hasSkull });
	conditions.push_back({ "There may not be a pending Character World Transfer for the character.", true }); // always
	conditions.push_back({ "The character may not have a pending Store transaction.", true }); // always
	conditions.push_back({ "Your purchases in the Store need to be all in sync.", true }); // always
	conditions.push_back({ "The character must be in a protection zone.", state.inProtectionZone });
	conditions.push_back({ "Your character may not have a logout block.", !state.hasLogoutBlock });
	conditions.push_back({ "There may not be an open namelock for the character.", true }); // always: a namelocked character cannot log in

	return conditions;
}

bool CharacterAuctionRules::allConditionsFulfilled(const std::vector<CharacterAuctionCondition> &conditions) {
	return std::ranges::all_of(conditions, [](const CharacterAuctionCondition &condition) {
		return condition.fulfilled;
	});
}

int64_t CharacterAuctionRules::nextServerSave(int64_t now, int64_t localMidnight, uint32_t serverSaveSecondOfDay) {
	auto serverSave = localMidnight + static_cast<int64_t>(serverSaveSecondOfDay % SecondsPerDay);
	while (serverSave <= now) {
		serverSave += SecondsPerDay;
	}
	return serverSave;
}

CharacterAuctionWindow CharacterAuctionRules::computeWindow(const CharacterAuctionSettings &settings, int64_t serverSave) {
	const auto minimumDays = static_cast<int64_t>(settings.minimumDays);
	const auto maximumDays = static_cast<int64_t>(std::max(settings.minimumDays, settings.maximumDays));

	CharacterAuctionWindow window;
	window.start = clampToU32(serverSave);
	window.minimumEnd = clampToU32(serverSave + minimumDays * SecondsPerDay);
	window.maximumEnd = clampToU32(serverSave + maximumDays * SecondsPerDay);
	return window;
}

uint16_t CharacterAuctionRules::makeHighlightId(CharacterAuctionHighlightCategory category, uint8_t index) {
	return static_cast<uint16_t>((static_cast<uint16_t>(category) << 8) | index);
}

const CharacterAuctionTextHighlight* CharacterAuctionRules::findHighlight(const std::vector<CharacterAuctionHighlightGroup> &groups, uint16_t id, CharacterAuctionHighlightCategory* category /* = nullptr*/) {
	for (const auto &group : groups) {
		for (const auto &entry : group.entries) {
			if (entry.id == id) {
				if (category) {
					*category = group.category;
				}
				return &entry;
			}
		}
	}
	return nullptr;
}

const CharacterAuctionItem* CharacterAuctionRules::findItem(const std::vector<CharacterAuctionItem> &items, uint16_t itemId, uint8_t tier) {
	const auto it = std::ranges::find_if(items, [itemId, tier](const CharacterAuctionItem &item) {
		return item.itemId == itemId && item.tier == tier;
	});
	return it != items.end() ? &*it : nullptr;
}

// ASSUMED(15.40): the error texts are ours; the official client shows whatever the server sends.
std::vector<std::string> CharacterAuctionRules::validateRequest(
	const CharacterAuctionSettings &settings,
	const CharacterAuctionWindow &window,
	const CharacterAuctionRequest &request,
	const std::vector<CharacterAuctionItem> &availableItems,
	const std::vector<CharacterAuctionItem> &availableStoreItems,
	const std::vector<CharacterAuctionHighlightGroup> &availableHighlights,
	uint32_t transferableCoins
) {
	std::vector<std::string> errors;

	if (request.minimumBid < settings.minimumBid) {
		errors.emplace_back("The starting price must be equal or higher than " + std::to_string(settings.minimumBid) + " Tibia Coins.");
	} else if (request.minimumBid > MaximumStartBid) {
		errors.emplace_back("The starting price must not be higher than " + std::to_string(MaximumStartBid) + " Tibia Coins.");
	}

	if (request.endTimestamp < window.minimumEnd || request.endTimestamp > window.maximumEnd) {
		errors.emplace_back("The end of the auction is outside the allowed period.");
	}

	if (request.items.size() > MaximumItems) {
		errors.emplace_back("You can highlight at most " + std::to_string(MaximumItems) + " items.");
	}

	if (request.storeItems.size() + request.highlights.size() > MaximumHighlights) {
		errors.emplace_back("You can select at most " + std::to_string(MaximumHighlights) + " sales arguments.");
	}

	if (hasDuplicates(request.items) || hasDuplicates(request.storeItems) || hasDuplicates(request.highlights)) {
		errors.emplace_back("You have selected the same item or sales argument more than once.");
	}

	const bool unknownItem = std::ranges::any_of(request.items, [&availableItems](const auto &item) {
		return findItem(availableItems, item.first, item.second) == nullptr;
	});
	const bool unknownStoreItem = std::ranges::any_of(request.storeItems, [&availableStoreItems](const auto &item) {
		return findItem(availableStoreItems, item.first, item.second) == nullptr;
	});
	if (unknownItem || unknownStoreItem) {
		errors.emplace_back("Your character no longer owns one of the selected items.");
	}

	const bool unknownHighlight = std::ranges::any_of(request.highlights, [&availableHighlights](uint16_t id) {
		return findHighlight(availableHighlights, id) == nullptr;
	});
	if (unknownHighlight) {
		errors.emplace_back("One of the selected sales arguments is no longer available.");
	}

	if (transferableCoins < settings.fee) {
		errors.emplace_back("You do not have enough transferable Tibia Coins to pay the auction fee.");
	}

	return errors;
}

uint32_t CharacterAuctionRules::commission(const CharacterAuctionSettings &settings, uint32_t price) {
	const auto percent = static_cast<uint64_t>(std::min<uint32_t>(settings.commissionPercent, 100));
	return static_cast<uint32_t>(static_cast<uint64_t>(price) * percent / 100);
}

uint32_t CharacterAuctionRules::sellerPayout(const CharacterAuctionSettings &settings, uint32_t price) {
	return price - commission(settings, price);
}

bool CharacterAuctionRules::isActive(CharacterAuctionStatus status) {
	return status == CharacterAuctionStatus::Pending || status == CharacterAuctionStatus::Running || status == CharacterAuctionStatus::AwaitingPayment;
}

CharacterAuctionTransition CharacterAuctionRules::nextTransition(const CharacterAuctionSnapshot &auction, int64_t now) {
	using enum CharacterAuctionTransition;
	switch (auction.status) {
		case CharacterAuctionStatus::Pending:
			return now >= auction.startAt ? Start : None;
		case CharacterAuctionStatus::Running:
			if (now < auction.endAt) {
				return None;
			}
			return auction.hasBidder ? CloseWithWinner : CloseWithoutBid;
		case CharacterAuctionStatus::AwaitingPayment:
			return now >= auction.paymentDueAt ? Annul : RetryPayment;
		default:
			return None;
	}
}

CharacterAuctionSettlement CharacterAuctionRules::settle(uint32_t commissionPercent, uint32_t price, uint32_t winnerReserve, uint32_t winnerTransferable) {
	CharacterAuctionSettlement settlement;
	const auto reserveUsed = std::min(winnerReserve, price);
	const auto charge = price - reserveUsed;
	if (charge > winnerTransferable) {
		return settlement;
	}

	CharacterAuctionSettings settings;
	settings.commissionPercent = commissionPercent;

	settlement.paid = true;
	settlement.reserveUsed = reserveUsed;
	settlement.reserveRefund = winnerReserve - reserveUsed;
	settlement.charge = charge;
	settlement.commission = commission(settings, price);
	settlement.sellerPayout = price - settlement.commission;
	return settlement;
}

CharacterAuctionCancelOutcome CharacterAuctionRules::cancelOutcome(CharacterAuctionStatus status, bool hasBidder) {
	if (status == CharacterAuctionStatus::Pending) {
		return { true, true };
	}
	if (status == CharacterAuctionStatus::Running && !hasBidder) {
		return { true, false };
	}
	return { false, false };
}
