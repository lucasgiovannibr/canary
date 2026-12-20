function onUpdateDatabase()
	logger.info("Updating database to version 69 (house auctions: bids over 2 billion and paid by the guild)")

	local resultId = db.storeQuery("SHOW COLUMNS FROM `houses` LIKE 'bid_guild'")
	if resultId then
		Result.free(resultId)
		return true
	end

	local changed = db.query([[
		ALTER TABLE `houses`
		    MODIFY `highest_bid` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    MODIFY `internal_bid` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    ADD COLUMN `bid_guild` int(11) UNSIGNED NOT NULL DEFAULT '0'
	]])
	if not changed then
		logger.error("Failed to change the auction columns of houses.")
		return false
	end

	return true
end
