/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

// Life cycle of a stored auction: start, end, payment, annulment and cancellation.
// Every step is one database transaction that locks the auction row and reads its state again, so a step that
// was interrupted (server stopped in the middle) is simply taken again on the next run and never applied twice.

#include "game/character_auction/character_auction.hpp"

#include "creatures/players/player.hpp"
#include "database/database.hpp"
#include "enums/account_coins.hpp"
#include "game/game.hpp"
#include "utils/tools.hpp"

#ifndef USE_PRECOMPILED_HEADERS
	#include <array>
	#include <optional>
	#include <string_view>
#endif

namespace CharacterAuctionCycleDetail {
	// A step may be followed by another one (start, then end); this bounds the loop of one auction.
	constexpr uint8_t MaximumStepsPerRun = 4;

	// ASSUMED(15.40): the official server gives hirelings of a sold character "a new generated name"; the names
	// it uses are not known, these are ours.
	constexpr std::array<std::string_view, 8> MaleHirelingNames = { "Aldric", "Bertram", "Cedric", "Dunstan", "Edmund", "Godfrey", "Hadrian", "Osric" };
	constexpr std::array<std::string_view, 8> FemaleHirelingNames = { "Adela", "Beatrix", "Cecily", "Edith", "Elinor", "Isolde", "Matilda", "Rowena" };
	constexpr uint8_t FemaleHirelingSex = 2; // HIRELING_SEX.FEMALE in data/libs/systems/hireling.lua

	struct AuctionRow {
		uint32_t id = 0;
		uint32_t playerId = 0;
		uint32_t sellerAccountId = 0;
		uint32_t bidderAccountId = 0;
		uint32_t currentBid = 0;
		uint32_t fee = 0;
		uint32_t commissionPercent = 0;
		CharacterAuctionSnapshot snapshot;
	};

	std::optional<AuctionRow> lockAuction(Database &database, uint32_t auctionId) {
		const auto result = database.storeQuery(fmt::format(
			"SELECT `player_id`, `seller_account_id`, `status`, `current_bid`, IFNULL(`bidder_account_id`, 0) AS `bidder`, `fee`, `commission_percent`, "
			"`start_at`, `end_at`, `payment_due_at` FROM `character_auctions` WHERE `id` = {} FOR UPDATE",
			auctionId
		));
		if (!result) {
			return std::nullopt;
		}

		AuctionRow row;
		row.id = auctionId;
		row.playerId = result->getNumber<uint32_t>("player_id");
		row.sellerAccountId = result->getNumber<uint32_t>("seller_account_id");
		row.bidderAccountId = result->getNumber<uint32_t>("bidder");
		row.currentBid = result->getNumber<uint32_t>("current_bid");
		row.fee = result->getNumber<uint32_t>("fee");
		row.commissionPercent = result->getNumber<uint32_t>("commission_percent");
		row.snapshot.status = static_cast<CharacterAuctionStatus>(result->getNumber<uint8_t>("status"));
		row.snapshot.startAt = result->getNumber<int64_t>("start_at");
		row.snapshot.endAt = result->getNumber<int64_t>("end_at");
		row.snapshot.paymentDueAt = result->getNumber<int64_t>("payment_due_at");
		row.snapshot.hasBidder = row.bidderAccountId != 0 && row.currentBid > 0;
		return row;
	}

	std::string playerName(Database &database, uint32_t playerId) {
		const auto result = database.storeQuery(fmt::format("SELECT `name` FROM `players` WHERE `id` = {}", playerId));
		return result ? result->getString("name") : fmt::format("#{}", playerId);
	}

	bool recordCoins(Database &database, uint32_t accountId, CoinTransactionType type, uint32_t amount, const std::string &description) {
		if (amount == 0) {
			return true;
		}

		const auto escaped = database.escapeString(description);
		return database.executeQuery(fmt::format(
				   "INSERT INTO `coins_transactions` (`account_id`, `type`, `coin_type`, `amount`, `description`) VALUES ({}, {}, {}, {}, {})",
				   accountId, static_cast<uint8_t>(type), static_cast<uint8_t>(CoinType::Transferable), amount, escaped
			   ))
			&& database.executeQuery(fmt::format(
				"INSERT INTO `store_history` (`account_id`, `mode`, `description`, `coin_type`, `coin_amount`, `time`) VALUES ({}, 0, {}, 1, {}{}, {})",
				accountId, escaped, type == CoinTransactionType::Remove ? "-" : "", amount, getTimeNow()
			));
	}

	// Coins that leave the reserve for good (fee used, reserve applied to the price, reserve lost).
	bool consumeReserved(Database &database, uint32_t accountId, uint32_t amount) {
		if (amount == 0) {
			return true;
		}
		return database.executeQuery(fmt::format(
			"UPDATE `accounts` SET `coins_reserved` = IF(`coins_reserved` >= {0}, `coins_reserved` - {0}, 0) WHERE `id` = {1}",
			amount, accountId
		));
	}

	bool releaseReserved(Database &database, uint32_t accountId, uint32_t amount, const std::string &description) {
		if (amount == 0) {
			return true;
		}
		return database.executeQuery(fmt::format(
				   "UPDATE `accounts` SET `coins_reserved` = IF(`coins_reserved` >= {0}, `coins_reserved` - {0}, 0), `coins_transferable` = `coins_transferable` + {0} WHERE `id` = {1}",
				   amount, accountId
			   ))
			&& recordCoins(database, accountId, CoinTransactionType::Add, amount, description);
	}

	bool addTransferable(Database &database, uint32_t accountId, uint32_t amount, const std::string &description) {
		if (amount == 0) {
			return true;
		}
		return database.executeQuery(fmt::format("UPDATE `accounts` SET `coins_transferable` = `coins_transferable` + {} WHERE `id` = {}", amount, accountId))
			&& recordCoins(database, accountId, CoinTransactionType::Add, amount, description);
	}

	uint32_t reservedByBids(Database &database, uint32_t auctionId, uint32_t accountId) {
		const auto result = database.storeQuery(fmt::format(
			"SELECT IFNULL(SUM(`reserved`), 0) AS `total` FROM `character_auction_bids` WHERE `auction_id` = {} AND `account_id` = {}",
			auctionId, accountId
		));
		return result ? result->getNumber<uint32_t>("total") : 0;
	}

	// Gives back what the bidders other than `keepAccountId` still have reserved for this auction (0 = everyone).
	bool releaseBidReserves(Database &database, uint32_t auctionId, uint32_t keepAccountId, const std::string &character) {
		std::vector<std::pair<uint32_t, uint32_t>> reserves;
		if (const auto result = database.storeQuery(fmt::format(
				"SELECT `account_id`, SUM(`reserved`) AS `total` FROM `character_auction_bids` WHERE `auction_id` = {} AND `account_id` <> {} "
				"GROUP BY `account_id` HAVING `total` > 0",
				auctionId, keepAccountId
			))) {
			do {
				reserves.emplace_back(result->getNumber<uint32_t>("account_id"), result->getNumber<uint32_t>("total"));
			} while (result->next());
		}

		for (const auto &[accountId, amount] : reserves) {
			if (!releaseReserved(database, accountId, amount, fmt::format("Character Auction bid reserve returned ({})", character))) {
				return false;
			}
		}

		return database.executeQuery(fmt::format(
			"UPDATE `character_auction_bids` SET `reserved` = 0 WHERE `auction_id` = {} AND `account_id` <> {}",
			auctionId, keepAccountId
		));
	}

	bool setStatus(Database &database, uint32_t auctionId, CharacterAuctionStatus status, int64_t finishedAt, int64_t paymentDueAt = 0) {
		return database.executeQuery(fmt::format(
			"UPDATE `character_auctions` SET `status` = {}, `finished_at` = {}, `payment_due_at` = IF({} > 0, {}, `payment_due_at`) WHERE `id` = {}",
			static_cast<uint8_t>(status), finishedAt, paymentDueAt, paymentDueAt, auctionId
		));
	}

	// Moves the character to the buyer's account. It is offline: an auctioned character cannot log in.
	bool transferCharacter(Database &database, const AuctionRow &auction, int32_t &formerSpouse) {
		const auto owner = database.storeQuery(fmt::format("SELECT `account_id`, `marriage_spouse` FROM `players` WHERE `id` = {} FOR UPDATE", auction.playerId));
		if (!owner || owner->getNumber<uint32_t>("account_id") != auction.sellerAccountId) {
			g_logger().error("[CharacterAuction] auction {}: player {} does not belong to the seller account {} anymore", auction.id, auction.playerId, auction.sellerAccountId);
			return false;
		}
		formerSpouse = owner->getNumber<int32_t>("marriage_spouse");

		std::vector<std::pair<uint32_t, uint8_t>> hirelings;
		if (const auto result = database.storeQuery(fmt::format("SELECT `id`, `sex` FROM `player_hirelings` WHERE `player_id` = {}", auction.playerId))) {
			do {
				hirelings.emplace_back(result->getNumber<uint32_t>("id"), result->getNumber<uint8_t>("sex"));
			} while (result->next());
		}

		for (const auto &[hirelingId, sex] : hirelings) {
			const auto &names = sex == FemaleHirelingSex ? FemaleHirelingNames : MaleHirelingNames;
			const auto name = std::string(names[hirelingId % names.size()]);
			if (!database.executeQuery(fmt::format("UPDATE `player_hirelings` SET `name` = {} WHERE `id` = {}", database.escapeString(name), hirelingId))) {
				return false;
			}
		}

		return database.executeQuery(fmt::format(
				   "UPDATE `players` SET `account_id` = {}, `marriage_status` = 0, `marriage_spouse` = -1 WHERE `id` = {}",
				   auction.bidderAccountId, auction.playerId
			   ))
			&& database.executeQuery(fmt::format("UPDATE `players` SET `marriage_status` = 0, `marriage_spouse` = -1 WHERE `marriage_spouse` = {}", auction.playerId))
			&& database.executeQuery(fmt::format("DELETE FROM `guild_membership` WHERE `player_id` = {}", auction.playerId))
			&& database.executeQuery(fmt::format("DELETE FROM `guild_invites` WHERE `player_id` = {}", auction.playerId))
			// The VIP list belongs to the account: the buyer only loses an entry that points to its new character.
			&& database.executeQuery(fmt::format("DELETE FROM `account_viplist` WHERE `account_id` = {} AND `player_id` = {}", auction.bidderAccountId, auction.playerId));
	}

	// One step of one auction. `applied` is the step that was committed (None when there was nothing to do).
	// `formerSpouse` is the player the sold character was married to, or -1.
	bool stepAuction(uint32_t auctionId, int64_t now, CharacterAuctionTransition &applied, bool &paid, int32_t &formerSpouse) {
		auto &database = g_database();
		applied = CharacterAuctionTransition::None;
		paid = false;
		formerSpouse = -1;

		const bool committed = DBTransaction::executeWithinTransactionRollbackOnFailure([&]() {
			const auto auction = lockAuction(database, auctionId);
			if (!auction) {
				return false;
			}

			using enum CharacterAuctionTransition;
			const auto transition = CharacterAuctionRules::nextTransition(auction->snapshot, now);
			const auto character = transition == None ? std::string() : playerName(database, auction->playerId);

			switch (transition) {
				case None:
					return true;

				case Start:
					applied = transition;
					return setStatus(database, auctionId, CharacterAuctionStatus::Running, 0);

				case CloseWithoutBid:
					applied = transition;
					// The fee is not given back for an auction that ended without a sale.
					return releaseBidReserves(database, auctionId, 0, character)
						&& consumeReserved(database, auction->sellerAccountId, auction->fee)
						&& setStatus(database, auctionId, CharacterAuctionStatus::Finished, now);

				case CloseWithWinner:
				case RetryPayment: {
					if (g_game().getPlayerByGUID(auction->playerId)) {
						g_logger().error("[CharacterAuction] auction {}: player {} is online, the sale waits for the next run", auctionId, character);
						return false;
					}

					if (!releaseBidReserves(database, auctionId, auction->bidderAccountId, character)) {
						return false;
					}

					const auto winner = database.storeQuery(fmt::format("SELECT `coins_transferable` FROM `accounts` WHERE `id` = {} FOR UPDATE", auction->bidderAccountId));
					if (!winner) {
						g_logger().error("[CharacterAuction] auction {}: bidder account {} not found", auctionId, auction->bidderAccountId);
						return false;
					}

					const auto reserve = reservedByBids(database, auctionId, auction->bidderAccountId);
					const auto settlement = CharacterAuctionRules::settle(auction->commissionPercent, auction->currentBid, reserve, winner->getNumber<uint32_t>("coins_transferable"));
					if (!settlement.paid) {
						if (transition == RetryPayment) {
							return true;
						}
						applied = transition;
						return setStatus(database, auctionId, CharacterAuctionStatus::AwaitingPayment, 0, now + static_cast<int64_t>(CharacterAuctionRules::PaymentDays) * CharacterAuctionRules::SecondsPerDay);
					}

					applied = transition;
					paid = true;
					return consumeReserved(database, auction->bidderAccountId, settlement.reserveUsed)
						&& releaseReserved(database, auction->bidderAccountId, settlement.reserveRefund, fmt::format("Character Auction bid reserve returned ({})", character))
						&& database.executeQuery(fmt::format("UPDATE `accounts` SET `coins_transferable` = `coins_transferable` - {} WHERE `id` = {}", settlement.charge, auction->bidderAccountId))
						&& recordCoins(database, auction->bidderAccountId, CoinTransactionType::Remove, auction->currentBid, fmt::format("Character Auction won ({})", character))
						&& database.executeQuery(fmt::format("UPDATE `character_auction_bids` SET `reserved` = 0 WHERE `auction_id` = {}", auctionId))
						&& consumeReserved(database, auction->sellerAccountId, auction->fee)
						&& addTransferable(database, auction->sellerAccountId, settlement.sellerPayout, fmt::format("Character Auction sold ({}), {} Tibia Coins commission kept", character, settlement.commission))
						&& transferCharacter(database, *auction, formerSpouse)
						&& setStatus(database, auctionId, CharacterAuctionStatus::Finished, now);
				}

				case Annul: {
					applied = transition;
					// ASSUMED(15.40): the reserve the winner loses is not paid to anyone, and the seller's fee is used.
					const auto reserve = reservedByBids(database, auctionId, auction->bidderAccountId);
					return releaseBidReserves(database, auctionId, auction->bidderAccountId, character)
						&& consumeReserved(database, auction->bidderAccountId, reserve)
						&& database.executeQuery(fmt::format("UPDATE `character_auction_bids` SET `reserved` = 0 WHERE `auction_id` = {}", auctionId))
						&& consumeReserved(database, auction->sellerAccountId, auction->fee)
						&& setStatus(database, auctionId, CharacterAuctionStatus::Annulled, now);
				}
			}
			return false;
		});

		if (!committed) {
			applied = CharacterAuctionTransition::None;
			paid = false;
			formerSpouse = -1;
			return false;
		}
		return true;
	}
} // namespace CharacterAuctionCycleDetail

CharacterAuctionCycleResult CharacterAuction::processAuctions() const {
	return processAuctions(static_cast<int64_t>(getTimeNow()));
}

CharacterAuctionCycleResult CharacterAuction::processAuctions(int64_t now) const {
	CharacterAuctionCycleResult result;

	std::vector<uint32_t> auctionIds;
	if (const auto rows = g_database().storeQuery(fmt::format(
			"SELECT `id` FROM `character_auctions` WHERE `status` IN ({}, {}, {}) ORDER BY `id`",
			static_cast<uint8_t>(CharacterAuctionStatus::Pending),
			static_cast<uint8_t>(CharacterAuctionStatus::Running),
			static_cast<uint8_t>(CharacterAuctionStatus::AwaitingPayment)
		))) {
		do {
			auctionIds.push_back(rows->getNumber<uint32_t>("id"));
		} while (rows->next());
	}

	for (const auto auctionId : auctionIds) {
		for (uint8_t step = 0; step < CharacterAuctionCycleDetail::MaximumStepsPerRun; ++step) {
			auto applied = CharacterAuctionTransition::None;
			bool paid = false;
			int32_t formerSpouse = -1;
			if (!CharacterAuctionCycleDetail::stepAuction(auctionId, now, applied, paid, formerSpouse)) {
				++result.failed;
				g_logger().error("[CharacterAuction] auction {} could not be processed, it will be tried again on the next run", auctionId);
				break;
			}

			using enum CharacterAuctionTransition;
			if (applied == None) {
				break;
			}

			// The former spouse may be online with the marriage still in memory, which would be saved again at logout.
			if (paid && formerSpouse > 0) {
				if (const auto spouse = g_game().getPlayerByGUID(static_cast<uint32_t>(formerSpouse))) {
					spouse->setMarriageSpouse(-1);
				}
			}

			switch (applied) {
				case Start:
					++result.started;
					break;
				case CloseWithoutBid:
					++result.closedWithoutBid;
					break;
				case CloseWithWinner:
				case RetryPayment:
					++(paid ? result.sold : result.awaitingPayment);
					break;
				case Annul:
					++result.annulled;
					break;
				default:
					break;
			}
			g_logger().info("[CharacterAuction] auction {}: step {}{}", auctionId, static_cast<uint8_t>(applied), paid ? " (sold)" : "");

			// Only a start can be followed by another step in the same run.
			if (applied != Start) {
				break;
			}
		}
	}

	if (!auctionIds.empty()) {
		g_logger().info(
			"[CharacterAuction] cycle: {} started, {} ended without bid, {} sold, {} awaiting payment, {} annulled, {} failed",
			result.started, result.closedWithoutBid, result.sold, result.awaitingPayment, result.annulled, result.failed
		);
	}
	return result;
}

CharacterAuctionCancelResult CharacterAuction::cancelAuction(uint32_t auctionId) const {
	using namespace CharacterAuctionCycleDetail;
	CharacterAuctionCancelResult result;
	auto &database = g_database();

	const bool committed = DBTransaction::executeWithinTransactionRollbackOnFailure([&]() {
		const auto auction = lockAuction(database, auctionId);
		if (!auction) {
			result.error = "The auction does not exist.";
			return false;
		}

		const auto outcome = CharacterAuctionRules::cancelOutcome(auction->snapshot.status, auction->snapshot.hasBidder);
		if (!outcome.allowed) {
			result.error = auction->snapshot.hasBidder ? "An auction with a bid cannot be cancelled." : "This auction cannot be cancelled anymore.";
			return false;
		}

		const auto character = playerName(database, auction->playerId);
		result.feeRefunded = outcome.refundFee;
		const bool feeDone = outcome.refundFee
			? releaseReserved(database, auction->sellerAccountId, auction->fee, fmt::format("Character Auction fee returned ({})", character))
			: consumeReserved(database, auction->sellerAccountId, auction->fee);
		return feeDone
			&& releaseBidReserves(database, auctionId, 0, character)
			&& setStatus(database, auctionId, CharacterAuctionStatus::Cancelled, static_cast<int64_t>(getTimeNow()));
	});

	if (!committed) {
		result.feeRefunded = false;
		if (result.error.empty()) {
			result.error = "The auction could not be cancelled. Please try again later.";
		}
		return result;
	}

	result.cancelled = true;
	g_logger().info("[CharacterAuction] auction {} cancelled, fee {}", auctionId, result.feeRefunded ? "returned" : "kept");
	return result;
}
