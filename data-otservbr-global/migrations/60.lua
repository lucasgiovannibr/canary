function onUpdateDatabase()
	logger.info("Updating database to version 60 (add store_history_market, details of coins sold on the Market)")

	if
		not db.query([[
		CREATE TABLE IF NOT EXISTS `store_history_market` (
		    `history_id` int(11) NOT NULL,
		    `character_name` varchar(255) NOT NULL,
		    `coins` int(11) UNSIGNED NOT NULL,
		    `piece_price` bigint(20) UNSIGNED NOT NULL,
		    `total_price` bigint(20) UNSIGNED NOT NULL,
		    CONSTRAINT `store_history_market_pk` PRIMARY KEY (`history_id`)
		) ENGINE=InnoDB DEFAULT CHARSET=utf8
	]])
	then
		logger.error("Failed to create table store_history_market.")
		return false
	end

	return true
end
