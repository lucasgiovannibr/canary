function onUpdateDatabase()
	logger.info("Updating database to version 63 (Character Auction)")

	if not db.query([[
		ALTER TABLE `accounts`
		    ADD `coins_reserved` int(12) UNSIGNED NOT NULL DEFAULT '0' AFTER `coins_transferable`
	]]) then
		logger.error("Failed to add the coins_reserved column.")
		return false
	end

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `character_auctions` (
		    `id` int(11) UNSIGNED NOT NULL AUTO_INCREMENT,
		    `player_id` int(11) NOT NULL,
		    `seller_account_id` int(11) UNSIGNED NOT NULL,
		    `status` tinyint(1) UNSIGNED NOT NULL DEFAULT '0',
		    `start_bid` int(11) UNSIGNED NOT NULL,
		    `current_bid` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    `bid_limit` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    `bidder_account_id` int(11) UNSIGNED DEFAULT NULL,
		    `fee` int(11) UNSIGNED NOT NULL,
		    `commission_percent` tinyint(3) UNSIGNED NOT NULL,
		    `created_at` bigint(20) UNSIGNED NOT NULL,
		    `start_at` bigint(20) UNSIGNED NOT NULL,
		    `end_at` bigint(20) UNSIGNED NOT NULL,
		    `payment_due_at` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    `finished_at` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    INDEX `character_auctions_player` (`player_id`),
		    INDEX `character_auctions_seller` (`seller_account_id`, `status`),
		    INDEX `character_auctions_status` (`status`, `end_at`),
		    CONSTRAINT `character_auctions_pk` PRIMARY KEY (`id`),
		    CONSTRAINT `character_auctions_player_fk`
		        FOREIGN KEY (`player_id`) REFERENCES `players` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `character_auctions_seller_fk`
		        FOREIGN KEY (`seller_account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the character_auctions table.")
		return false
	end

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `character_auction_highlights` (
		    `id` int(11) UNSIGNED NOT NULL AUTO_INCREMENT,
		    `auction_id` int(11) UNSIGNED NOT NULL,
		    `kind` tinyint(1) UNSIGNED NOT NULL,
		    `position` tinyint(3) UNSIGNED NOT NULL,
		    `item_id` smallint(5) UNSIGNED NOT NULL DEFAULT '0',
		    `tier` tinyint(3) UNSIGNED NOT NULL DEFAULT '0',
		    `amount` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    `highlight_id` smallint(5) UNSIGNED NOT NULL DEFAULT '0',
		    `category` tinyint(3) UNSIGNED NOT NULL DEFAULT '0',
		    `text` varchar(255) NOT NULL DEFAULT '',
		    INDEX `character_auction_highlights_auction` (`auction_id`),
		    CONSTRAINT `character_auction_highlights_pk` PRIMARY KEY (`id`),
		    CONSTRAINT `character_auction_highlights_auction_fk`
		        FOREIGN KEY (`auction_id`) REFERENCES `character_auctions` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the character_auction_highlights table.")
		return false
	end

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `character_auction_bids` (
		    `id` int(11) UNSIGNED NOT NULL AUTO_INCREMENT,
		    `auction_id` int(11) UNSIGNED NOT NULL,
		    `account_id` int(11) UNSIGNED NOT NULL,
		    `bid_limit` int(11) UNSIGNED NOT NULL,
		    `reserved` int(11) UNSIGNED NOT NULL,
		    `created_at` bigint(20) UNSIGNED NOT NULL,
		    INDEX `character_auction_bids_auction` (`auction_id`),
		    INDEX `character_auction_bids_account` (`account_id`),
		    CONSTRAINT `character_auction_bids_pk` PRIMARY KEY (`id`),
		    CONSTRAINT `character_auction_bids_auction_fk`
		        FOREIGN KEY (`auction_id`) REFERENCES `character_auctions` (`id`)
		        ON DELETE CASCADE,
		    CONSTRAINT `character_auction_bids_account_fk`
		        FOREIGN KEY (`account_id`) REFERENCES `accounts` (`id`)
		        ON DELETE CASCADE
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create the character_auction_bids table.")
		return false
	end

	return true
end
