function onUpdateDatabase()
	logger.info("Updating database to version 61 (add task board highscores to players)")

	if not db.query([[
		ALTER TABLE `players`
		    ADD `bounty_points_earned` int(11) UNSIGNED NOT NULL DEFAULT '0',
		    ADD `weekly_tasks_completed` int(11) UNSIGNED NOT NULL DEFAULT '0'
	]]) then
		logger.error("Failed to add the task board highscore columns.")
		return false
	end

	return true
end
