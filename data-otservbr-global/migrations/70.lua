function onUpdateDatabase()
	logger.info("Updating database to version 70 (highscore Goshnar's Taint)")

	local resultId = db.storeQuery("SHOW COLUMNS FROM `players` LIKE 'goshnar_taint'")
	if resultId then
		Result.free(resultId)
		return true
	end

	if not db.query("ALTER TABLE `players` ADD COLUMN `goshnar_taint` int(11) UNSIGNED NOT NULL DEFAULT '0' AFTER `drome_score`") then
		logger.error("Failed to add the goshnar_taint column.")
		return false
	end

	return true
end
