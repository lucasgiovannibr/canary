/**
 * Canary - A free and open-source MMORPG server emulator
 * Copyright (©) 2019–present OpenTibiaBR <opentibiabr@outlook.com>
 * Repository: https://github.com/opentibiabr/canary
 * License: https://github.com/opentibiabr/canary/blob/main/LICENSE
 * Contributors: https://github.com/opentibiabr/canary/graphs/contributors
 * Website: https://docs.opentibiabr.com/
 */

#include "io/ioguild.hpp"

#include "database/database.hpp"
#include "creatures/players/grouping/guild.hpp"
#include "game/game.hpp"

std::shared_ptr<Guild> IOGuild::loadGuild(uint32_t guildId) {
	Database &db = Database::getInstance();
	std::ostringstream query;
	query << "SELECT `name`, `balance`, `motd` FROM `guilds` WHERE `id` = " << guildId;
	if (DBResult_ptr result = db.storeQuery(query.str())) {
		const auto guild = std::make_shared<Guild>(guildId, result->getString("name"));
		guild->setBankBalance(result->getNumber<uint64_t>("balance"));
		guild->setMotd(result->getString("motd"));
		query.str(std::string());
		query << "SELECT `id`, `name`, `level` FROM `guild_ranks` WHERE `guild_id` = " << guildId;

		if ((result = db.storeQuery(query.str()))) {
			do {
				guild->addRank(result->getNumber<uint32_t>("id"), result->getString("name"), result->getNumber<uint16_t>("level"));
			} while (result->next());
		}
		return guild;
	}
	return nullptr;
}

void IOGuild::saveGuild(const std::shared_ptr<Guild> &guild) {
	if (!guild) {
		return;
	}
	Database &db = Database::getInstance();
	std::ostringstream updateQuery;
	updateQuery << "UPDATE `guilds` SET ";
	updateQuery << "`balance` = " << guild->getBankBalance();
	updateQuery << " WHERE `id` = " << guild->getId();
	db.executeQuery(updateQuery.str());
}

// guild message edited in game (0x9C); the column already exists (schema.sql, guilds.motd varchar(255))
void IOGuild::saveGuildMotd(uint32_t guildId, const std::string &motd) {
	Database &db = Database::getInstance();
	std::ostringstream query;
	query << "UPDATE `guilds` SET `motd` = " << db.escapeString(motd) << " WHERE `id` = " << guildId;
	db.executeQuery(query.str());
}

void IOGuild::increaseBankBalance(uint32_t guildId, uint64_t amount) {
	if (const auto guild = g_game().getGuild(guildId)) {
		guild->setBankBalance(guild->getBankBalance() + amount);
		saveGuild(guild);
		return;
	}

	Database::getInstance().executeQuery(fmt::format("UPDATE `guilds` SET `balance` = `balance` + {} WHERE `id` = {}", amount, guildId));
}

uint32_t IOGuild::getLeaderGuid(uint32_t guildId) {
	const auto result = Database::getInstance().storeQuery(fmt::format("SELECT `ownerid` FROM `guilds` WHERE `id` = {}", guildId));
	return result ? result->getNumber<uint32_t>("ownerid") : 0;
}

uint32_t IOGuild::getGuildIdByLeader(uint32_t playerGuid) {
	const auto result = Database::getInstance().storeQuery(fmt::format("SELECT `id` FROM `guilds` WHERE `ownerid` = {}", playerGuid));
	return result ? result->getNumber<uint32_t>("id") : 0;
}

uint32_t IOGuild::getGuildIdByName(const std::string &name) {
	Database &db = Database::getInstance();

	std::ostringstream query;
	query << "SELECT `id` FROM `guilds` WHERE `name` = " << db.escapeString(name);

	DBResult_ptr result = db.storeQuery(query.str());
	if (!result) {
		return 0;
	}
	return result->getNumber<uint32_t>("id");
}

void IOGuild::getWarList(uint32_t guildId, GuildWarVector &guildWarVector) {
	std::ostringstream query;
	query << "SELECT `guild1`, `guild2` FROM `guild_wars` WHERE (`guild1` = " << guildId << " OR `guild2` = " << guildId << ") AND `status` = 1";

	DBResult_ptr result = Database::getInstance().storeQuery(query.str());
	if (!result) {
		return;
	}

	do {
		auto guild1 = result->getNumber<uint32_t>("guild1");
		if (guildId != guild1) {
			guildWarVector.push_back(guild1);
		} else {
			guildWarVector.push_back(result->getNumber<uint32_t>("guild2"));
		}
	} while (result->next());
}
