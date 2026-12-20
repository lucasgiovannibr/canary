function onUpdateDatabase()
	logger.info("Updating database to version 68 (sales of one coin offer put together in the Store history)")

	-- The Market offer each sale came from and what was left of it, so the details of a sale show the whole offer.
	-- `offer_created` goes along because the ids of `market_offers` may start again when the table is empty
	local resultId = db.storeQuery("SHOW COLUMNS FROM `store_history_market` LIKE 'offer_id'")
	if resultId then
		Result.free(resultId)
		return true
	end

	local changed = db.query([[
		ALTER TABLE `store_history_market`
		    ADD COLUMN `offer_id` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    ADD COLUMN `offer_created` bigint(20) UNSIGNED NOT NULL DEFAULT '0',
		    ADD COLUMN `offer_left` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    ADD INDEX `store_history_market_offer` (`offer_id`, `offer_created`)
	]])
	if not changed then
		logger.error("Failed to add the offer columns to store_history_market.")
		return false
	end

	return true
end
