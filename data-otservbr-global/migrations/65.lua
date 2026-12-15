function onUpdateDatabase()
	logger.info("Updating database to version 65 (Tibiadrome: drome score, rotation scores and rewards)")

	if not db.query([[
		ALTER TABLE `players`
		    ADD `drome_score` int(11) UNSIGNED NOT NULL DEFAULT '0'
	]]) then
		logger.error("Failed to add the drome_score column.")
		return false
	end

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `tibiadrome_scores` (
		    `player_id` int(11) NOT NULL,
		    `rota` int(11) UNSIGNED NOT NULL,
		    `drome_level` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    `level_exp` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    `reached_at` bigint(20) NOT NULL DEFAULT '0',
		    CONSTRAINT `tibiadrome_scores_pk` PRIMARY KEY (`player_id`, `rota`),
		    INDEX `rota_level` (`rota`, `drome_level`),
		    CONSTRAINT `tibiadrome_scores_players_fk`
		        FOREIGN KEY (`player_id`) REFERENCES `players` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the tibiadrome_scores table.")
		return false
	end

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `tibiadrome_rewards` (
		    `player_id` int(11) NOT NULL,
		    `rota` int(11) UNSIGNED NOT NULL,
		    `rank` int(11) UNSIGNED NOT NULL,
		    `points` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    `potions` tinyint(3) UNSIGNED NOT NULL DEFAULT '0',
		    `champion` tinyint(1) NOT NULL DEFAULT '0',
		    `claimed` tinyint(1) NOT NULL DEFAULT '0',
		    CONSTRAINT `tibiadrome_rewards_pk` PRIMARY KEY (`player_id`, `rota`),
		    CONSTRAINT `tibiadrome_rewards_players_fk`
		        FOREIGN KEY (`player_id`) REFERENCES `players` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the tibiadrome_rewards table.")
		return false
	end

	return true
end
