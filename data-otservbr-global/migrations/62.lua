function onUpdateDatabase()
	logger.info("Updating database to version 62 (add Phosphorus Record highscore to players)")

	if not db.query([[
		ALTER TABLE `players`
		    ADD `phosphorus_record` int(11) UNSIGNED NOT NULL DEFAULT '0'
	]]) then
		logger.error("Failed to add the phosphorus_record column.")
		return false
	end

	return true
end
